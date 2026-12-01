defmodule Macaw.Draw.AxisTest do
  # Axes as scene elements (spec/06 §17) and the tick count from a length (§16).
  use ExUnit.Case, async: true

  alias Macaw.Format, as: MacawFormat
  alias Macaw.Draw.{Axis, Format, Scale, Ticks}
  alias Macaw.Frame.Test.Golden

  @orientations [:top, :bottom, :left, :right]

  # The golden's scales, visualize's test/visualize/axis_golden_test.exs's.
  def scales do
    [
      linear: Scale.new!(:linear, domain: [0, 100], range: [0, 200]),
      band: Scale.new!(:band, domain: [:a, :b, :c], range: [0, 120], padding: 0.2),
      band_round:
        Scale.new!(:band, domain: [:a, :b, :c], range: [0, 100], padding: 0.1, round: true)
    ]
  end

  # Regenerate with MACAW_FRAME_GOLDEN_WRITE=1 mix test test/macaw/draw/axis_test.exs.
  def render do
    for orient <- @orientations, {name, scale} <- scales() do
      "#{orient} #{name} #{scale |> Axis.new!(orient) |> Axis.ticks(4) |> Axis.render!()}"
    end
    |> Enum.join("\n")
    |> Kernel.<>("\n")
  end

  # scales-ticks-count
  @tag verifies: ["spec/06-draw-scales.md#scales-ticks-count"]
  test "tick_count is floor(length / 80) across and floor(length / 35) down, held to 2..10: 600 across is 7, 240 is 3, 300 down is 8, 800 across and 350 down reach 10",
    do: scales_ticks_count()

  defp scales_ticks_count do
    assert Ticks.tick_count(600, :bottom) == 7
    assert Ticks.tick_count(240, :top) == 3
    assert Ticks.tick_count(300, :left) == 8
    assert Ticks.tick_count(800, "bottom") == 10
    assert Ticks.tick_count(350, "right") == 10
    assert Ticks.tick_count(5000, :bottom) == 10
    assert Ticks.tick_count(10, :left) == 2
    assert Ticks.tick_count(-600, :bottom) == 7

    assert Ticks.tick_count(600, "sideways") ==
             {:error, [{[1], {:unknown, :orientation, "sideways"}}]}
  end

  # scales-axis-golden
  @tag verifies: ["spec/06-draw-scales.md#scales-axis-golden"]
  test "the rendered SVG of every orientation over a linear, a band and a rounded band scale matches visualize's axis golden byte for byte with --mw- property names; the domain line, tick lines and label offsets follow the tables; a tick the scale places nowhere is not drawn",
    do: scales_axis_golden()

  defp scales_axis_golden do
    Golden.assert("axis.txt", render())

    recorded =
      "axis.txt"
      |> Golden.path()
      |> File.read!()
      |> String.split("\n", trim: true)
      |> Enum.map(&(&1 |> String.split(" ") |> Enum.take(2) |> Enum.join(" ")))

    assert recorded == for(o <- @orientations, {n, _} <- scales(), do: "#{o} #{n}")

    band = Keyword.fetch!(scales(), :band)
    svg = band |> Axis.bottom!() |> Axis.tick_values([:a, :zz, :c]) |> Axis.render!()
    assert length(String.split(svg, ~s|class="tick"|)) == 3
  end

  # scales-axis-positional
  @tag verifies: ["spec/06-draw-scales.md#scales-axis-positional"]
  test "top/1, right/1, bottom/1, left/1 and new/2 answer an axis for every continuous scale, a band and a numeric ordinal, and {:not_positional, kind} for quantile, quantize, threshold, color and a non-numeric ordinal",
    do: scales_axis_positional()

  defp scales_axis_positional do
    positional = [
      Scale.linear(),
      Scale.log(),
      Scale.power(),
      Scale.sqrt(),
      Scale.symlog(),
      Scale.time(),
      Scale.radial(),
      Scale.band(),
      Scale.new!(:ordinal, domain: [:a, :b], range: [0, 10])
    ]

    for scale <- positional, side <- [&Axis.top/1, &Axis.right/1, &Axis.bottom/1, &Axis.left/1] do
      assert {:ok, %Axis{scale: ^scale}} = side.(scale)
    end

    assert {:ok, %Axis{orient: :left}} = Axis.new(Scale.linear(), "left")

    for {scale, kind} <- [
          {Scale.quantile(), :quantile},
          {Scale.quantize(), :quantize},
          {Scale.threshold(), :threshold},
          {Scale.sequential!(:blues), :sequential},
          {Scale.new!(:ordinal, domain: [:a], range: ["red"]), :ordinal}
        ] do
      assert Axis.bottom(scale) == {:error, [{[], {:not_positional, kind}}]}
    end
  end

  # scales-axis-theme
  @tag verifies: ["spec/06-draw-scales.md#scales-axis-theme"]
  test "an axis in css mode carries var(--mw-axis, …), var(--mw-text, …) and the font slots with literal fallbacks, in literal mode the plain values, never currentColor; the group is aria-hidden",
    do: scales_axis_theme()

  defp scales_axis_theme do
    axis = Axis.bottom!(Keyword.fetch!(scales(), :linear))
    css = Axis.render!(axis)
    assert css =~ ~s|stroke="var(--mw-axis, #666666)"|
    assert css =~ ~s|fill="var(--mw-text, #333333)"|
    assert css =~ ~s|font-size="var(--mw-font-size, 10px)"|
    assert css =~ ~s|font-family="var(--mw-font-family, sans-serif)"|
    assert css =~ ~s|aria-hidden="true"|

    literal = Axis.render!(axis, resolve: :literal)
    refute literal =~ "var(--mw"
    assert literal =~ ~s|font-family="sans-serif"|

    {:ok, group} = Axis.generate(axis, resolve: :literal)
    assert group.attrs == %{aria_hidden: "true"}

    assert %Macaw.Layers.Color{} =
             hd(tl(group.children)).children |> hd() |> Map.fetch!(:style) |> Map.fetch!(:stroke)

    for svg <- [css, literal], do: refute(svg =~ "currentColor")
  end

  # scales-axis-default-label
  @tag verifies: ["spec/06-draw-scales.md#scales-axis-default-label"]
  test "the default label rounds a float to six decimals in plain notation with no trailing zeros, no exponent and no -0, and prints any other value with to_string; each format struct and a function label the ticks, a function's non-string answer falling back to the default label",
    do: scales_axis_default_label()

  defp scales_axis_default_label do
    assert Axis.default_label(2.0) == "2"
    assert Axis.default_label(0.1 + 0.2) == "0.3"
    assert Axis.default_label(1000.0) == "1000"
    assert Axis.default_label(0.00001) == "0.00001"
    assert Axis.default_label(1.0e21) == "1000000000000000000000"
    assert Axis.default_label(-0.0) == "0"
    assert Axis.default_label(-0.0000001) == "0"
    assert Axis.default_label(:a) == "a"
    assert Axis.default_label(~U[2024-01-01 00:00:00Z]) == "2024-01-01 00:00:00Z"

    linear = Scale.new!(:linear, domain: [0, 2_000_000], range: [0, 100])

    labels = fn axis ->
      Regex.scan(~r/>([^<]+)<\/text>/, Axis.render!(axis)) |> Enum.map(&List.last/1)
    end

    base = linear |> Axis.bottom!() |> Axis.tick_values([0, 1_500_000])

    assert labels.(Axis.tick_format(base, Format.for_scale!(linear))) == ["0", "1.5M"]
    assert labels.(Axis.tick_format(base, MacawFormat.parse!(",.1f"))) == ["0.0", "1,500,000.0"]
    measured = labels.(Axis.tick_format(base, MacawFormat.for_measure!(%{unit: "s"})))
    assert length(measured) == 2
    assert labels.(Axis.tick_format(base, &"#{&1}!")) == ["0!", "1500000!"]
    assert labels.(Axis.tick_format(base, fn _ -> 7 end)) == ["0", "1500000"]

    time =
      Scale.new!(:time,
        domain: [~U[2024-03-01 00:00:00Z], ~U[2024-03-02 00:00:00Z]],
        range: [0, 10]
      )

    {:ok, pattern} = MacawFormat.parse_time("%H:%M")

    dated =
      time
      |> Axis.bottom!()
      |> Axis.tick_values([~U[2024-03-01 06:00:00Z]])
      |> Axis.tick_format(pattern)

    assert labels.(dated) == ["06:00"]
  end
end
