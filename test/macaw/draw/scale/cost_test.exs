defmodule Macaw.Draw.Scale.CostTest do
  # A scale is built once and applied many times (spec/06 §20), and each continuous kind's
  # apply/2 has an absolute pin beside its ratio (spec/12 §8, the scales row): the count
  # measured when the gate was written plus a tenth, with that count and its date.
  use ExUnit.Case, async: true

  alias Macaw.Draw.Scale
  alias Macaw.Draw.Scale.{Band, Linear, Ordinal, Time}
  alias Macaw.Frame.Test.Work

  @moduletag :gate

  @n 100_000
  @floats Enum.map(0..(@n - 1), &(&1 * 0.01))
  @instants Enum.map(0..(@n - 1), &(1_700_000_000_000_000 + &1 * 1_000_000))

  # The bare arithmetic of a linear map, called per value as a scale's apply/2 is.
  def bare(x, d0, d1, r0, r1), do: r0 + (x - d0) / (d1 - d0) * (r1 - r0)

  defp linear, do: Scale.new!(:linear, domain: [0, 1000], range: [0, 700])

  # scales-cost-apply
  @tag verifies: ["spec/06-draw-scales.md#scales-cost-apply"]
  test "apply over a 1,000-category band and ordinal domain costs the reductions of one over 10 within 5%; Linear over 100,000 floats is within 1.1x the bare arithmetic and Time.apply_instants over 100,000 integer instants within 1.2x Linear, in reductions, ms reported beside",
    do: scales_cost_apply()

  # 100 lookups of the last category, which a linear search reaches last.
  defp lookups(:band, n) do
    scale = Scale.new!(:band, domain: Enum.to_list(1..n), range: [0, 1000])
    {count, _} = Work.gate(fn -> for _ <- 1..100, do: Band.apply(scale, n) end)
    count
  end

  defp lookups(:ordinal, n) do
    scale = Scale.new!(:ordinal, domain: Enum.to_list(1..n), range: [:a, :b, :c])
    {count, _} = Work.gate(fn -> for _ <- 1..100, do: Ordinal.apply(scale, n) end)
    count
  end

  defp scales_cost_apply do
    for kind <- [:band, :ordinal] do
      small = lookups(kind, 10)
      large = lookups(kind, 1000)
      assert large <= small * 1.05, "#{kind}: 1,000 categories #{large}, 10 #{small}"
    end

    scale = linear()
    {bare, _} = Work.gate(fn -> Enum.map(@floats, &bare(&1, 0, 1000, 0, 700)) end)
    {mapped, _} = Work.gate(fn -> Enum.map(@floats, &Linear.apply(scale, &1)) end)
    assert mapped <= 1.1 * bare, "Linear #{mapped}, bare #{bare}"

    time =
      Scale.new!(:time, domain: [List.first(@instants), List.last(@instants)], range: [0, 700])

    {instants, _} = Work.gate(fn -> Time.apply_instants(time, @instants) end)
    assert instants <= 1.2 * mapped, "Time.apply_instants #{instants}, Linear #{mapped}"
  end

  # {measured, pinned}: the count measured on 2026-11-16 (macaw_frame#17) and the bound, a
  # tenth above it (spec/12 §1.2). apply/2 goes through the facade, as a layer's does.
  @apply_pins %{
    linear: {600_007, 660_008},
    log: {1_700_007, 1_870_008},
    power: {2_100_005, 2_310_006},
    sqrt: {2_100_005, 2_310_006},
    symlog: {1_700_007, 1_870_008},
    time: {1_300_007, 1_430_008},
    radial: {900_007, 990_008}
  }

  # {measured, pinned}: ticks/2 at 10 of each continuous kind, the count measured on
  # 2026-11-16 (macaw_frame#17) and the bound, a tenth above it (spec/12 §1.2).
  @ticks_pins %{
    linear: {82, 91},
    log: {372, 410},
    power: {83, 92},
    sqrt: {83, 92},
    symlog: {91, 101},
    time: {1_388, 1_527},
    radial: {40, 44}
  }

  for kind <- [:linear, :log, :power, :sqrt, :symlog, :time, :radial] do
    @kind kind
    test "the #{kind} scale's apply/2 over a 100,000-value packed column counts within its pin" do
      {scale, column} = column(@kind)
      {count, _} = Work.gate(fn -> Enum.map(column, &Scale.apply(scale, &1)) end)
      {measured, pin} = @apply_pins[@kind]
      assert count <= pin, "#{count} over the pin #{pin} (measured #{measured})"
    end

    test "the #{kind} scale's ticks/2 at 10 counts within its pin" do
      {scale, _column} = column(@kind)
      {count, _} = Work.gate(fn -> Scale.ticks(scale, 10) end)
      {measured, pin} = @ticks_pins[@kind]
      assert count <= pin, "#{count} over the pin #{pin} (measured #{measured})"
    end
  end

  # {measured, pinned} on 2026-11-16 (macaw_frame#19): the derived format of one axis per
  # kind, derived and writing its ten ticks.
  @format_pins %{
    linear: {1_470, 1_617},
    log: {4_849, 5_334},
    power: {1_470, 1_617},
    sqrt: {1_470, 1_617},
    symlog: {870, 957},
    time: {1_019, 1_121},
    radial: {1_354, 1_489}
  }

  for kind <- [:linear, :log, :power, :sqrt, :symlog, :time, :radial] do
    @kind kind
    test "the #{kind} scale's derived format at 10 ticks counts within its pin" do
      {scale, _column} = column(@kind)
      ticks = Scale.ticks(scale, 10)

      {count, _} =
        Work.gate(fn ->
          format = Macaw.Draw.Format.for_scale!(scale, count: 10)
          Enum.map(ticks, &Macaw.Draw.Format.write(format, &1))
        end)

      {measured, pin} = @format_pins[@kind]
      assert count <= pin, "#{count} over the pin #{pin} (measured #{measured})"
    end
  end

  test "Band.apply/2 over 1,000 categories counts within its pin" do
    scale = Scale.new!(:band, domain: Enum.to_list(1..1000), range: [0, 1000])
    {count, _} = Work.gate(fn -> Enum.map(1..1000, &Band.apply(scale, &1)) end)
    # Measured 2026-11-16 (macaw_frame#18): 7,006 reductions.
    assert count <= 7_707, "#{count} over the pin 7,707 (measured 7,006)"
  end

  # Ordinal states its lookup constant in the domain (spec/06 §20) and had no absolute pin
  # beside the ratio; the listing gate asks for one (spec/12 §8).
  test "Ordinal.apply/2 over 1,000 categories counts within its pin" do
    scale = Scale.new!(:ordinal, domain: Enum.to_list(1..1000), range: [:a, :b, :c])
    {count, _} = Work.gate(fn -> Enum.map(1..1000, &Ordinal.apply(scale, &1)) end)
    # Measured 2026-11-17 (macaw_frame#76): 7,006 reductions.
    assert count <= 7_707, "#{count} over the pin 7,707 (measured 7,006)"
  end

  defp column(:time),
    do:
      {Scale.new!(:time, domain: [List.first(@instants), List.last(@instants)], range: [0, 700]),
       @instants}

  defp column(:log),
    do: {Scale.new!(:log, domain: [0.01, 1000], range: [0, 700]), Enum.map(@floats, &(&1 + 0.01))}

  defp column(kind), do: {Scale.new!(kind, domain: [0, 1000], range: [0, 700]), @floats}
end
