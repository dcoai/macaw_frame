defmodule Macaw.Draw.ScaleTest do
  # The facade (spec/06 §2, §3): the protocol, collapsed domains, clamping, the builder
  # new/2 and names read by spelling.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Draw.Scale

  alias Macaw.Draw.Scale.{
    Band,
    Color,
    Linear,
    Log,
    Ordinal,
    Power,
    Quantile,
    Quantize,
    Radial,
    Symlog,
    Threshold,
    Time
  }

  @continuous [
    {:linear, Linear},
    {:log, Log},
    {:power, Power},
    {:sqrt, Power},
    {:symlog, Symlog},
    {:time, Time},
    {:radial, Radial}
  ]

  defp every_kind do
    for {kind, _module} <- @continuous do
      Scale.new!(kind, domain: domain(kind), range: [0, 100])
    end
  end

  defp callbacks do
    {:ok, specs} = Code.Typespec.fetch_callbacks(Macaw.Draw.Scale.Behaviour)
    Enum.map(specs, &elem(&1, 0))
  end

  defp domain(:log), do: [1, 1000]
  defp domain(:time), do: [~U[2024-01-01 00:00:00Z], ~U[2024-02-01 00:00:00Z]]
  defp domain(_kind), do: [0, 10]

  # scales-protocol
  @tag verifies: ["spec/06-draw-scales.md#scales-protocol"]
  test "every kind is built through the facade and answers all nine operations; the operations that do not apply are identity, nil or 0 as the table says; a module missing a callback fails to compile under warnings-as-errors",
    do: scales_protocol()

  defp scales_protocol do
    for scale <- every_kind() do
      module = scale.__struct__
      assert length(callbacks()) == 9
      assert Enum.all?(callbacks(), fn {f, a} -> function_exported?(module, f, a) end)

      assert {_, [Macaw.Draw.Scale.Behaviour]} =
               List.keyfind(module.__info__(:attributes), [Macaw.Draw.Scale.Behaviour], 1)

      assert {:ok, _} = Scale.domain(scale, domain(Scale.kind(scale)))
      assert {:ok, _} = Scale.range(scale, [0, 1])
      assert is_float(Scale.apply(scale, Enum.at(domain(Scale.kind(scale)), 1)))
      assert Scale.invert(scale, 50) != nil
      assert is_list(Scale.ticks(scale)) and Scale.ticks(scale) != []
      assert is_struct(Scale.nice(scale), module)
      assert Scale.padding(scale, 0.2) == scale
      assert Scale.bandwidth(scale) == 0
      assert Scale.clamp(scale, true).clamp?
    end

    radial = Scale.new!(:radial, domain: [0, 360])
    assert Scale.nice(radial) == radial

    assert Scale.kinds() ==
             ~w(linear log power sqrt symlog time radial ordinal band quantile quantize threshold sequential diverging)a

    # The discrete, discretizing and color scales: invert nil, nice identity, clamp identity
    # (but Color's), padding identity (but Band's), bandwidth 0 (but Band's).
    discrete = [
      Scale.new!(:ordinal, domain: [:a, :b], range: [1, 2]),
      Scale.new!(:band, domain: [:a, :b], range: [0, 100]),
      Scale.new!(:quantile, domain: [1, 2, 3, 4], range: [:lo, :hi]),
      Scale.new!(:quantize, domain: [0, 10], range: [:lo, :hi]),
      Scale.new!(:threshold, domain: [5], range: [:lo, :hi]),
      Scale.new!(:sequential, interpolator: :blues),
      Scale.new!(:diverging, interpolator: :rdbu)
    ]

    for scale <- discrete do
      module = scale.__struct__
      assert Enum.all?(callbacks(), fn {f, a} -> function_exported?(module, f, a) end)
      assert Scale.invert(scale, 1) == nil
      assert Scale.nice(scale) == scale
      assert is_list(Scale.ticks(scale))
      assert Scale.apply(scale, 1) != nil or module in [Ordinal, Band]
    end

    [ordinal, band, quantile, quantize, threshold, sequential, diverging] = discrete
    assert Scale.ticks(ordinal) == [:a, :b]
    assert Scale.ticks(band) == [:a, :b]
    assert Scale.ticks(quantile) == [2.5]
    assert Scale.ticks(quantize) == [5.0]
    assert Scale.ticks(threshold) == [5]
    assert Scale.ticks(sequential, 5) == [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]
    assert Scale.ticks(diverging, 2) == [0.0, 0.5, 1.0]
    assert Scale.bandwidth(band) == 50.0
    assert Scale.padding!(band, 0.5) != band

    for s <- [ordinal, quantile, quantize, threshold, sequential],
        do: assert(Scale.padding(s, 0.2) == s)

    for s <- [ordinal, band, quantile, quantize, threshold],
        do: assert(Scale.clamp(s, false) == s)

    refute Scale.clamp(sequential, false).clamp?
    assert sequential.clamp?

    assert Enum.map(discrete, &Scale.kind/1) ==
             ~w(ordinal band quantile quantize threshold sequential diverging)a

    # A module declaring the behavior and missing a callback warns at compile time.
    source = """
    defmodule Macaw.Draw.ScaleTest.Missing do
      @behaviour Macaw.Draw.Scale.Behaviour
      def domain(s, _), do: s
    end
    """

    warnings =
      ExUnit.CaptureIO.capture_io(:stderr, fn -> Code.compile_string(source, "missing.ex") end)

    assert warnings =~ "function apply/2 required by"
    assert warnings =~ "Macaw.Draw.Scale.Behaviour is not implemented"
  end

  # scales-collapsed
  @tag verifies: ["spec/06-draw-scales.md#scales-collapsed"]
  test "on every continuous scale a domain with d0 == d1 maps every value to the range's midpoint and a range with r0 == r1 inverts every value to the domain's midpoint; descending domains and ranges map and invert by the same formulas",
    do: scales_collapsed()

  defp scales_collapsed do
    for {kind, collapsed} <- [
          linear: [5, 5],
          log: [10, 10],
          power: [5, 5],
          sqrt: [4, 4],
          symlog: [-3, -3],
          radial: [7, 7],
          time: [~U[2024-01-01 00:00:00Z], ~U[2024-01-01 00:00:00Z]]
        ] do
      scale = Scale.new!(kind, domain: collapsed, range: [100, 300])
      value = if kind == :time, do: ~U[2030-01-01 00:00:00Z], else: 9
      assert Scale.apply(scale, value) == 200.0, inspect(kind)
    end

    for kind <- [:linear, :log, :power, :sqrt, :symlog, :radial] do
      d = if kind == :log, do: [1, 100], else: [0, 100]
      scale = Scale.new!(kind, domain: d, range: [50, 50])
      expected = Scale.invert(Scale.new!(kind, domain: d, range: [0, 2]), 1)
      assert_in_delta Scale.invert(scale, 123), expected, 1.0e-9
    end

    t =
      Scale.new!(:time,
        domain: [~U[2024-01-01 00:00:00Z], ~U[2024-01-03 00:00:00Z]],
        range: [5, 5]
      )

    assert Scale.invert(t, 99) == ~U[2024-01-02 00:00:00.000000Z]

    for kind <- [:linear, :power, :sqrt, :symlog, :radial] do
      up = Scale.new!(kind, domain: [0, 10], range: [0, 100])
      down = Scale.new!(kind, domain: [10, 0], range: [100, 0])
      assert_in_delta Scale.apply(up, 3), Scale.apply(down, 3), 1.0e-9
      assert_in_delta Scale.invert(down, Scale.apply(down, 3)), 3.0, 1.0e-9
    end
  end

  # scales-clamp-forms
  @tag verifies: ["spec/06-draw-scales.md#scales-clamp-forms"]
  test "with clamping on, a value past either end of the domain maps to the nearer end of the range on every clamping scale, by t for Linear, Log, Time, Radial and Color and by the output for Power and Symlog; invert never clamps",
    do: scales_clamp_forms()

  defp scales_clamp_forms do
    for {kind, low, high} <- [
          {:linear, -5, 20},
          {:log, 0.01, 1.0e6},
          {:power, -5, 20},
          {:sqrt, 0, 400},
          {:symlog, -50, 50},
          {:radial, -5, 20},
          {:time, ~U[2020-01-01 00:00:00Z], ~U[2030-01-01 00:00:00Z]}
        ] do
      scale = Scale.new!(kind, domain: domain(kind), range: [0, 100], clamp: true)
      assert Scale.apply(scale, low) == 0, inspect(kind)
      assert Scale.apply(scale, high) == 100, inspect(kind)
      reversed = Scale.range!(scale, [100, 0])
      assert Scale.apply(reversed, low) == 100
      assert Scale.apply(reversed, high) == 0
    end

    for kind <- [:linear, :power, :symlog, :radial] do
      scale = Scale.new!(kind, domain: [0, 10], range: [0, 100], clamp: true)

      assert_in_delta Scale.invert(scale, 200),
                      Scale.invert(Scale.clamp(scale, false), 200),
                      1.0e-9

      assert Scale.invert(scale, 200) > 10
    end
  end

  # scales-new-builder
  @tag verifies: ["spec/06-draw-scales.md#scales-new-builder"]
  test "new/2 builds each kind from its options, a string kind and string keys read by spelling, and equals the setters' result; every bad option is a fault at its key in one answer, an option the kind does not take is unknown_key, and new!/2 raises exactly those faults",
    do: scales_new_builder()

  defp scales_new_builder do
    assert Scale.new("linear", %{"domain" => [0, 10], "range" => [0, 100], "clamp" => true}) ==
             {:ok,
              Linear.new()
              |> Linear.domain!([0, 10])
              |> Linear.range!([0, 100])
              |> Linear.clamp(true)}

    assert Scale.new(:log, base: 2, domain: [1, 64]) ==
             {:ok, 2 |> Log.new!() |> Log.domain!([1, 64])}

    assert Scale.new(:power, exponent: 3, domain: {-1, 1}) ==
             {:ok, Power.new() |> Power.exponent(3) |> Power.domain!([-1, 1])}

    assert Scale.new(:sqrt, []) == {:ok, Power.sqrt()}
    assert Scale.new(:symlog, constant: 10) == {:ok, Symlog.constant!(Symlog.new(), 10)}

    assert Scale.new("time", zone: "Europe/London") ==
             {:ok, Time.zone!(Time.new(), "Europe/London")}

    assert Scale.new(:radial, domain: [0, 360]) == {:ok, Radial.domain!(Radial.new(), [0, 360])}

    assert Scale.new(:ordinal, domain: [:a, :b], range: [1, 2], unknown: 0) ==
             {:ok,
              Ordinal.new()
              |> Ordinal.domain([:a, :b])
              |> Ordinal.range([1, 2])
              |> Ordinal.unknown(0)}

    assert Scale.new(:band, domain: [:a, :b], range: [0, 10], padding: 0.1, align: 0, round: true) ==
             {:ok,
              Band.new()
              |> Band.domain([:a, :b])
              |> Band.range!([0, 10])
              |> Band.padding!(0.1)
              |> Band.align!(0)
              |> Band.round(true)}

    assert Scale.new(:quantile, domain: [3, 1, 2], range: [:a, :b]) ==
             {:ok, Quantile.new() |> Quantile.domain!([3, 1, 2]) |> Quantile.range([:a, :b])}

    assert Scale.new(:quantize, domain: {0, 9}, range: [:a]) ==
             {:ok, Quantize.new() |> Quantize.domain!([0, 9]) |> Quantize.range([:a])}

    assert Scale.new(:threshold, domain: [5], range: [:a, :b]) ==
             {:ok, Threshold.new() |> Threshold.domain!([5]) |> Threshold.range([:a, :b])}

    assert Scale.new("sequential", %{"interpolator" => "viridis", "domain" => [0, 50]}) ==
             {:ok, :viridis |> Color.sequential!() |> Color.domain!([0, 50])}

    assert Scale.new(:diverging, interpolator: :rdbu, domain: [-1, 0, 1], clamp: false) ==
             {:ok, :rdbu |> Color.diverging!() |> Color.domain!([-1, 0, 1]) |> Color.clamp(false)}

    assert Scale.new(:band, padding: 1, padding_outer: -1, align: 2) ==
             {:error,
              [
                {[:align], {:range, :align, 2}},
                {[:padding], {:range, :padding, 1}},
                {[:padding_outer], {:range, :padding_outer, -1}}
              ]}

    assert Scale.new(:sequential, domain: [0, 1, 2]) ==
             {:error, [{[:domain], {:type, :domain, :sequential}}, {[:interpolator], :required}]}

    assert Scale.new(:diverging, interpolator: "nope") ==
             {:error, [{[:interpolator], {:unknown, :scheme, "nope"}}]}

    assert Scale.new(:ordinal, clamp: true) == {:error, [{[:clamp], :unknown_key}]}

    faults = [
      {[:base], {:log_base, 1}},
      {[:clamp], {:type, :boolean}},
      {[:domain, 0], {:not_positive, 0}},
      {[:range], {:type, :pair}}
    ]

    assert Scale.new(:log, base: 1, domain: [0, 10], range: :wide, clamp: "yes") ==
             {:error, faults}

    assert %Macaw.Draw.Error{reason: ^faults} =
             catch_error(Scale.new!(:log, base: 1, domain: [0, 10], range: :wide, clamp: "yes"))

    assert Scale.new(:linear, base: 2, padding: 0.1) ==
             {:error, [{[:base], :unknown_key}, {[:padding], :unknown_key}]}

    assert Scale.new(:linear, %{"bogus" => 1}) == {:error, [{["bogus"], :unknown_key}]}
    assert Scale.new(:linear, :nope) == {:error, [{[], {:type, :options}}]}
    assert Scale.new(:linear, [1, 2]) == {:error, [{[], {:type, :options}}]}
    assert Scale.new("lineer", []) == {:error, [{[], {:unknown, :kind, "lineer"}}]}
  end

  # scales-names-spelling
  @tag verifies: ["spec/06-draw-scales.md#scales-names-spelling"]
  test "every function that takes a kind, a scheme, an orientation or an interval accepts the atom and its string alike; an unknown spelling is {:unknown, vocabulary, string} and no atom is created reading it",
    do: scales_names_spelling()

  defp scales_names_spelling do
    for kind <- Scale.kinds() do
      assert Scale.new(kind, []) == Scale.new(Atom.to_string(kind), [])
    end

    assert Color.sequential("viridis") == Color.sequential(:viridis)

    assert Macaw.Draw.Axis.new(Scale.linear(), "left") ==
             Macaw.Draw.Axis.new(Scale.linear(), :left)

    side = "side_never_an_atom_#{System.unique_integer([:positive])}"

    assert Macaw.Draw.Axis.new(Scale.linear(), side) ==
             {:error, [{[1], {:unknown, :orientation, side}}]}

    assert Macaw.Draw.Ticks.tick_count(600, "bottom") == Macaw.Draw.Ticks.tick_count(600, :bottom)
    scheme = "scheme_never_an_atom_#{System.unique_integer([:positive])}"
    assert Color.sequential(scheme) == {:error, [{[], {:unknown, :scheme, scheme}}]}
    assert Color.scheme(scheme) == nil

    spelling = "kind_never_an_atom_#{System.unique_integer([:positive])}"
    assert Scale.new(spelling, []) == {:error, [{[], {:unknown, :kind, spelling}}]}
    key = "key_never_an_atom_#{System.unique_integer([:positive])}"
    assert Scale.new("linear", %{key => 1}) == {:error, [{[key], :unknown_key}]}

    for name <- [spelling, key, scheme, side] do
      assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
    end
  end
end
