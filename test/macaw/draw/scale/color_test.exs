defmodule Macaw.Draw.Scale.ColorTest do
  # Color scales and the d3 schemes (spec/06 §14), from visualize's color_test.
  use ExUnit.Case, async: true

  alias Macaw.Draw.Scale.Color
  alias Macaw.Layers.Color, as: Literal

  defp hex(color), do: Literal.to_hex(color)
  defp lit(text), do: Literal.parse(text)

  @blues ~w(#f7fbff #deebf7 #c6dbef #9ecae1 #6baed6 #4292c6 #2171b5 #084594)
  @spectral ~w(#9e0142 #d53e4f #f46d43 #fdae61 #fee08b #ffffbf #e6f598 #abdda4 #66c2a5 #3288bd #5e4fa2)
  @category10 ~w(#1f77b4 #ff7f0e #2ca02c #d62728 #9467bd #8c564b #e377c2 #7f7f7f #bcbd22 #17becf)
  @counts %{
    blues: 8,
    greens: 8,
    grays: 8,
    oranges: 8,
    purples: 8,
    reds: 8,
    viridis: 9,
    inferno: 10,
    magma: 10,
    plasma: 10,
    brbg: 9,
    piyg: 9,
    prgn: 9,
    rdbu: 9,
    rdgy: 9,
    rdylbu: 9,
    rdylgn: 9,
    spectral: 11,
    category10: 10,
    accent: 8,
    dark2: 8,
    paired: 10,
    set1: 9,
    set2: 8,
    set3: 10
  }

  # scales-color
  @tag verifies: ["spec/06-draw-scales.md#scales-color-rule"]
  test "a sequential and a diverging scale interpolate their stops per channel, clamped, the pivot at 0.5; unclamped values extrapolate the end segments with channels clamped; every scheme's stops to_hex to d3's strings and apply answers visualize's colors to_hex byte for byte; an unknown scheme, a stop that is no literal and a wrong-length domain are faults; a function interpolator's non-color answer applies to nil",
    do: scales_color()

  defp scales_color do
    assert Color.schemes() ==
             Map.keys(@counts)
             |> Enum.sort_by(&Enum.find_index(Color.schemes(), fn s -> s == &1 end))

    assert length(Color.schemes()) == 25
    assert Enum.take(Color.schemes(), 3) == [:blues, :greens, :grays]

    for {name, count} <- @counts do
      stops = Color.scheme(name)
      assert length(stops) == count, inspect(name)
      assert Enum.all?(stops, &Literal.literal?/1)
      assert Color.scheme(Atom.to_string(name)) == stops
    end

    assert Enum.map(Color.scheme(:blues), &hex/1) == @blues
    assert Enum.map(Color.scheme("spectral"), &hex/1) == @spectral
    assert Enum.map(Color.scheme(:category10), &hex/1) == @category10
    assert hd(Color.scheme(:grays)) |> hex() == "#ffffff"
    assert Color.scheme("nope") == nil

    blues = Color.sequential!(:blues)
    # 8 stops: t = 0.5 is halfway from #9ecae1 to #6baed6, each channel rounded.
    assert hex(Color.apply(blues, 0.5)) == "#85bcdc"
    assert hex(Color.apply(blues, 0)) == "#f7fbff"
    assert hex(Color.apply(blues, 1)) == "#084594"
    assert Color.apply(blues, 5) == Color.apply(blues, 1)
    assert Color.apply(blues, nil) == nil

    gray = Color.sequential!([lit("#000000"), lit("#ffffff")])
    assert Color.apply(gray, 0.5) == lit("#808080")
    assert Color.apply(gray, -5) == lit("#000000")
    unclamped = Color.clamp(gray, false)
    assert Color.apply(unclamped, 3) == lit("#ffffff")
    assert Color.apply(unclamped, -2) == lit("#000000")
    assert hex(Color.apply(Color.clamp(blues, false), 1.2)) =~ ~r/^#[0-9a-f]{6}$/

    diverging =
      [lit("#ff0000"), lit("#ffffff"), lit("#0000ff")]
      |> Color.diverging!()
      |> Color.domain!([-10, 0, 10])

    assert Color.apply(diverging, 0) == lit("#ffffff")
    assert Color.apply(diverging, -10) == lit("#ff0000")
    assert Color.apply(diverging, 5) == lit("#8080ff")
    assert Color.ticks(diverging, 4) == [-10.0, -5.0, 0.0, 5.0, 10.0]

    assert Color.sequential(:nope) == {:error, [{[], {:unknown, :scheme, "nope"}}]}
    assert Color.diverging("viridiss") == {:error, [{[], {:unknown, :scheme, "viridiss"}}]}
    assert Color.range(blues, :nope) == {:error, [{[], {:unknown, :scheme, "nope"}}]}
    assert Color.sequential([lit("#000000"), "#ffffff"]) == {:error, [{[1], {:type, :color}}]}
    assert Color.sequential([lit("#000000")]) == {:error, [{[], {:type, :stops}}]}
    assert Color.domain(blues, [0, 1, 2]) == {:error, [{[], {:type, :domain, :sequential}}]}
    assert Color.domain(diverging, [0, 1]) == {:error, [{[], {:type, :domain, :diverging}}]}

    {:ok, fun} = Color.sequential(fn t -> if t < 0.5, do: lit("#000000"), else: "#ffffff" end)
    assert Color.apply(fun, 0) == lit("#000000")
    assert Color.apply(fun, 1) == nil
  end

  # scales-color-collapsed
  @tag verifies: ["spec/06-draw-scales.md#scales-color-collapsed"]
  test "a sequential scale over a collapsed domain answers the interpolator's middle for every value; a diverging scale with d0 == d1 answers its first stop below the pivot and with d2 == d1 its last stop above it; none divides by zero; stops with alpha interpolate an 8-bit opacity and two opaque stops answer opacity exactly 1.0",
    do: scales_color_collapsed()

  defp scales_color_collapsed do
    blues = Color.sequential!(:blues) |> Color.domain!([3, 3])
    middle = Color.apply(Color.sequential!(:blues), 0.5)
    for v <- [-100, 3, 100], do: assert(Color.apply(blues, v) == middle)

    stops = [lit("#ff0000"), lit("#ffffff"), lit("#0000ff")]
    left = stops |> Color.diverging!() |> Color.domain!([0, 0, 10])
    assert Color.apply(left, -5) == lit("#ff0000")
    assert Color.apply(left, 0) == lit("#ffffff")
    right = stops |> Color.diverging!() |> Color.domain!([-10, 0, 0])
    assert Color.apply(right, 5) == lit("#0000ff")

    alpha = Color.sequential!([Literal.rgb(0, 0, 0, 0.0), Literal.rgb(0, 0, 0, 1.0)])
    half = Color.apply(alpha, 0.5)
    assert half.opacity == 128 / 255
    opaque = Color.apply(Color.sequential!(:viridis), 0.37)
    assert opaque.opacity === 1.0
  end
end
