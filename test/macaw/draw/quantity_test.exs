defmodule Macaw.Draw.QuantityTest do
  # Quantity display (spec/06 §19), visualize's quantity_test display cases carried over.
  use ExUnit.Case, async: true

  alias Macaw.Draw.{Format, Quantity, Scale}

  defp linear(domain), do: Scale.new!(:linear, domain: domain)
  defp log(domain), do: Scale.new!(:log, domain: domain)

  defp labels(scale, measure, values, opts \\ []) do
    {:ok, format} = Quantity.formatter(scale, measure, opts)
    Enum.map(values, &Format.write(format, &1))
  end

  # scales-quantity-display-unit
  @tag verifies: ["spec/06-draw-scales.md#scales-quantity-display-unit"]
  test "display_unit picks the largest member the magnitude fills to at least 1, else the smallest, for each example of the section under as_posted and us; a unit no family holds, a unit with no factor and a measure with no quantity keep the unit; M = 0 keeps a member unit; a refused measure and an unknown system are faults",
    do: scales_quantity_display_unit()

  defp scales_quantity_display_unit do
    for {domain, measure, opts, display} <- [
          {[0, 1500], %{unit: "ms"}, [], "s"},
          {[0, 900], %{unit: "ms"}, [], "ms"},
          {[0, 90], %{unit: "s"}, [], "min"},
          {[0, 1_500_000], %{unit: "By"}, [], "MBy"},
          {[0, 0.5], %{unit: "/s"}, [], "/min"},
          {[0, 3000], %{unit: "W"}, [], "kW"},
          {[0, 0.5], %{unit: "m"}, [], "cm"},
          {[0, 80], %{unit: "kg"}, [system: :us], "[lb_av]"},
          {[0, 5000], %{unit: "m"}, [system: :us], "[mi_i]"},
          {[0, 20], %{unit: "l"}, [system: :us], "[gal_us]"},
          {[0, 30], %{unit: "Cel"}, [system: :us], "[degF]"},
          {[950, 1050], %{unit: "hPa"}, [system: :us], "[in_i'Hg]"},
          {[-1500, 10], %{unit: "ms"}, [], "s"},
          {[0, 0], %{unit: "ms"}, [], "ms"},
          {[0, 1500], %{unit: "rad/s"}, [], "rad/s"},
          {[0, 1500], %{unit: "Cel"}, [], "Cel"},
          {[0, 1500], %{unit: "{conn}", quantity: nil}, [], "{conn}"}
        ] do
      assert Quantity.display_unit(domain, measure, opts) == {:ok, display},
             inspect({measure, domain})
    end

    assert Quantity.display_unit([0, 1500], %{}) == {:ok, nil}
    assert {:error, [{[:measure], _}]} = Quantity.display_unit([0, 1], %{unit: "sec"})

    assert Quantity.display_unit([0, 1], %{unit: "s"}, system: :imperial) ==
             {:error, [{[:system], {:unknown_system, :imperial}}]}
  end

  # scales-quantity-ticks
  @tag verifies: ["spec/06-draw-scales.md#scales-quantity-ticks-rule"]
  test "ticks are round numbers in the display unit placed back in the scale's unit, as the kg-to-lb and s-to-min examples give; nil when the display unit is the unit, with no unit or quantity, for a currency, and on scales other than linear, power and radial",
    do: scales_quantity_ticks()

  defp scales_quantity_ticks do
    {:ok, pounds} = Quantity.ticks(linear([0, 40]), %{unit: "kg"}, system: :us, count: 5)
    assert length(pounds) == 5

    Enum.zip_with(pounds, [0, 20, 40, 60, 80], fn placed, lb ->
      assert_in_delta placed, lb * 0.45359237, 1.0e-9
    end)

    {:ok, minutes} = Quantity.ticks(linear([0, 100]), %{unit: "s"})
    assert Enum.map(minutes, &round/1) == Enum.to_list(0..96//12)

    assert Quantity.ticks(linear([0, 900]), %{unit: "ms"}) == {:ok, nil}
    assert Quantity.ticks(linear([0, 900]), %{}) == {:ok, nil}
    assert Quantity.ticks(linear([0, 9000]), %{unit: "{iso4217:USD}"}) == {:ok, nil}
    assert Quantity.ticks(log([1, 1.0e6]), %{unit: "ms"}) == {:ok, nil}
    assert Quantity.ticks(Scale.new!(:power, domain: [0, 100]), %{unit: "s"}) != {:ok, nil}
  end

  # scales-quantity-formatter
  @tag verifies: ["spec/06-draw-scales.md#scales-quantity-formatter"]
  test "the formatter writes ticks in the display unit with its suffix and one notation, a count by SI from a thousand, log ticks each in its own unit at round numbers, currency as money by the locale's symbol or the code after; a placed tick of ticks/3 is labeled with its round number; every case of visualize's Quantity.formatter tests writes byte for byte what visualize wrote",
    do: scales_quantity_formatter()

  defp scales_quantity_formatter do
    assert labels(linear([0, 1500]), %{unit: "ms"}, [0, 500, 1000, 1500]) == [
             "0 s",
             "0.5 s",
             "1 s",
             "1.5 s"
           ]

    assert labels(linear([0, 900]), %{unit: "ms"}, [0, 450, 900]) == ["0 ms", "450 ms", "900 ms"]

    assert labels(linear([0, 2_500_000]), %{unit: "By"}, [0, 1_000_000, 2_500_000]) == [
             "0 MB",
             "1 MB",
             "2.5 MB"
           ]

    assert labels(linear([0, 100]), %{unit: "%"}, [0, 45]) == ["0%", "45%"]
    assert labels(linear([-10, 30]), %{unit: "Cel"}, [-10, 20]) == ["-10 °C", "20 °C"]
    assert labels(linear([0, 0.5]), %{unit: "{request}/s"}, [0.25, 0.5]) == ["15/min", "30/min"]
    assert labels(linear([0, 3_000]), %{quantity: :power}, [1500]) == ["1.5 kW"]

    assert labels(linear([0, 90_000]), %{unit: "{conn}"}, [0, 45_000, 90_000]) == [
             "0",
             "45k",
             "90k"
           ]

    assert labels(linear([0, 900]), %{quantity: :count}, [450]) == ["450"]
    assert labels(linear([0, 2.0e6]), %{quantity: :count}, [500_000]) == ["0.5M"]
    assert labels(linear([0, 1500]), %{unit: "d"}, [1500]) == ["1,500 d"]
    assert labels(linear([0, 1500]), %{unit: "Cel"}, [1500]) == ["1,500 °C"]

    assert labels(log([0.001, 1000]), %{unit: "s"}, [0.001, 0.01, 0.1, 1, 10, 100, 1000]) ==
             ["1 ms", "10 ms", "100 ms", "1 s", "10 s", "100 s", "1k s"]

    assert labels(log([1, 1.0e9]), %{unit: "By"}, [1, 1000, 1.0e6, 1.0e9]) == [
             "1 B",
             "1 kB",
             "1 MB",
             "1 GB"
           ]

    assert labels(log([1, 1.0e6]), %{unit: "{x}"}, [1, 1000, 1.0e6]) == ["1", "1k", "1M"]
    assert labels(linear([0, 90_000]), %{}, [90_000]) == ["90,000"]
    assert labels(linear([0, 1]), %{unit: "s"}, [:gap]) == ["gap"]
    assert Quantity.formatter(Scale.new!(:band, domain: [:a, :b]), %{unit: "s"}) == {:ok, nil}

    assert labels(linear([0, 1500]), %{unit: "{iso4217:USD}"}, [0, 500, 1500]) == [
             "$0",
             "$0.5k",
             "$1.5k"
           ]

    assert labels(linear([-2.0e6, 0]), %{unit: "{iso4217:EUR}"}, [-2.0e6]) == ["-€2M"]
    assert labels(linear([0, 1500]), %{unit: "{iso4217:CHF}"}, [1500]) == ["1.5k CHF"]

    # Placed ticks are labeled with their round numbers, never the value converted back.
    scale = linear([0, 40])
    {:ok, placed} = Quantity.ticks(scale, %{unit: "kg"}, system: :us, count: 5)

    assert labels(scale, %{unit: "kg"}, placed, system: :us, count: 5) == [
             "0 lb",
             "20 lb",
             "40 lb",
             "60 lb",
             "80 lb"
           ]

    assert {:error, [{[:measure], _}]} = Quantity.formatter(linear([0, 1]), %{unit: "sec"})

    assert Quantity.suffix("s") == " s"
    assert Quantity.suffix("%") == "%"
    assert Quantity.suffix("/min") == "/min"
    assert Quantity.suffix("1") == ""
    assert Quantity.suffix(nil) == ""
    assert Quantity.suffix("Cel") == " °C"
    assert {:error, _} = Quantity.suffix("sec!")
  end
end
