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
end
